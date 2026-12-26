-- swyr look, part 3: friendlier library and menus. A KOReader user patch, written for v2026.07.1.
-- Only draws: no file of KOReader changes, no function changes, no setting is written.
-- The icons are in koreader/icons (see ui/SOURCES.txt). Taken off by ui/remove.sh.
-- Every part stands alone inside a pcall. A part that does not fit leaves KOReader as it was and writes
-- one line starting "swyr ui:" to the log.
local logger = require("logger")

local complained = {}
local function complain(part, err)
    if complained[part] then return end
    complained[part] = true
    logger.info("swyr ui: left out", part, "-", tostring(err))
end
local function part(name, func)
    local ok, err = pcall(func)
    if not ok then complain(name, err) end
end
-- Runs func for the look only. On an error the widget stays as KOReader made it.
local function try(name, func, ...)
    local ok, res = pcall(func, ...)
    if ok then return res end
    complain(name, res)
end

part("everything", function()

local BD = require("ui/bidi")
local CenterContainer = require("ui/widget/container/centercontainer")
local DataStorage = require("datastorage")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local LeftContainer = require("ui/widget/container/leftcontainer")
local OverlapGroup = require("ui/widget/overlapgroup")
local RightContainer = require("ui/widget/container/rightcontainer")
local Screen = require("device").screen
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local TopContainer = require("ui/widget/container/topcontainer")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local lfs = require("libs/libkoreader-lfs")
local userpatch = require("userpatch")
local _ = require("gettext")
local C_ = _.pgettext

-- An icon of ours, or nil when its file is not there: then the text is shown as before.
local ICONS = DataStorage:getDataDir() .. "/icons/"
local there = {}
local function icon(name, size, height)
    if there[name] == nil then
        there[name] = lfs.attributes(ICONS .. name .. ".svg", "mode") == "file"
            or lfs.attributes(ICONS .. name .. ".png", "mode") == "file"
    end
    if not there[name] then return end
    return IconWidget:new{ icon = name, width = size, height = height or size }
end

local function upvalue(func, name)
    local value = userpatch.getUpValue(func, name)
    return assert(value, name .. " not found")
end

------------------------------------------------------------------------------------------------
-- Library: folders without the slash, each with an icon
------------------------------------------------------------------------------------------------
-- Examples. Put the names of your own folders here. Any other folder gets the plain folder icon
local CATEGORY = {
    ["Art"] = "swyr.fill.palette",
    ["Cooking"] = "swyr.fill.cooking-pot",
    ["Fiction"] = "swyr.fill.book-open",
    ["Music"] = "swyr.fill.music-notes",
    ["Reference"] = "swyr.fill.book-bookmark",
    ["Science"] = "swyr.fill.flask",
    ["Travel"] = "swyr.fill.airplane-tilt",
}

local function isFolder(entry)
    return entry.path and not entry.is_file and not entry.file
        and (entry.is_go_up or (entry.attr and entry.attr.mode == "directory"))
end
local function folderIcon(entry)
    if entry.is_go_up then return "swyr.fill.arrow-u-up-left" end
    return CATEGORY[entry.path:match("([^/]+)/*$") or ""] or "swyr.fill.folder"
end
-- What a folder row says. Only for drawing: sorting and searching go on using KOReader's own text.
local function folderText(entry, text)
    if entry.is_go_up then
        local parent = entry.path:gsub("/%.%.$", ""):match("^(.*)/[^/]+$")
        return parent == G_reader_settings:readSetting("home_dir") and _("Library") or _("Up one folder")
    end
    return #text > 1 and (text:gsub("/$", "")) or text
end

-- Plain list (classic view, folder chooser, search results)
part("plain list", function()
    local Menu = require("ui/widget/menu")
    local MenuItem = upvalue(Menu.updateItems, "MenuItem")
    local init = MenuItem.init
    function MenuItem:init(...)
        local entry, state, state_w = self.entry, nil, self.state_w
        local changed = try("plain list", function()
            if not entry or not entry.path or entry.state then return end
            local folder = isFolder(entry)
            if not folder and not (self.menu and self.menu.path_items and entry.is_file) then return end
            local size = math.min(Screen:scaleBySize(30), math.floor(self.dimen.h * 0.7))
            local widget = icon(folder and folderIcon(entry) or "swyr.book-bookmark", size)
            if not widget then return end
            if folder then self.text = folderText(entry, self.text) end
            state = entry.state
            entry.state = widget
            self.state_w = size + Screen:scaleBySize(12)
            return true
        end)
        init(self, ...)
        if changed then
            entry.state = state
            self.state_w = state_w
        end
    end
end)

-- List with covers: the row of a folder is built anew, a book keeps KOReader's row
local function listRow(self)
    local dimen = Geom:new{ w = self.width, h = self.height - 2 * self.underline_h }
    local pad = Screen:scaleBySize(10)
    local size = math.floor(dimen.h * 0.58)
    local picture = icon(folderIcon(self.entry), size)
    if not picture then return end

    -- "6 (file sign)" becomes 6 and a book. Anything more (folders inside, a star) stays as it is.
    local count = (self.mandatory or ""):match("^(%d+) \u{F016}$")
    local info_size = math.max(12, math.min(20, math.floor(16 * dimen.h / Screen:scaleBySize(64))))
    local right = HorizontalGroup:new{ align = "center" }
    table.insert(right, TextWidget:new{ text = count or self.mandatory or "", face = Font:getFace("cfont", info_size) })
    local book = count and icon("swyr.book-bookmark", Screen:scaleBySize(info_size + 2))
    if book then
        table.insert(right, HorizontalSpan:new{ width = Screen:scaleBySize(6) })
        table.insert(right, book)
    end
    table.insert(right, HorizontalSpan:new{ width = pad })

    local column = dimen.h -- as wide as the covers in the rows of books
    local name = TextBoxWidget:new{
        text = BD.directory(self.text),
        face = Font:getFace("cfont", math.max(14, math.min(24, math.floor(20 * dimen.h / Screen:scaleBySize(64))))),
        width = dimen.w - column - right:getSize().w - 2 * pad,
        alignment = "left",
        bold = true,
        height = dimen.h,
        height_adjust = true,
        height_overflow_show_ellipsis = true,
    }
    return VerticalGroup:new{
        VerticalSpan:new{ width = self.underline_h },
        OverlapGroup:new{
            dimen = dimen:copy(),
            LeftContainer:new{
                dimen = dimen:copy(),
                HorizontalGroup:new{
                    align = "center",
                    CenterContainer:new{ dimen = Geom:new{ w = column, h = dimen.h }, picture },
                    HorizontalSpan:new{ width = Screen:scaleBySize(5) },
                    name,
                },
            },
            RightContainer:new{ dimen = dimen:copy(), right },
        },
    }
end
local function patchList()
    local ListMenu = require("listmenu")
    local Item = upvalue(ListMenu._updateItemsBuildUI, "ListMenuItem")
    local update = Item.update
    function Item:update(...)
        local folder = isFolder(self.entry)
        if folder then self.text = try("cover list", folderText, self.entry, self.text) or self.text end
        update(self, ...)
        if folder then
            local row = try("cover list", listRow, self)
            if row then
                local previous = self._underline_container[1]
                self._underline_container[1] = row
                if previous then previous:free() end
            end
        end
    end
end

-- Grid of covers: an icon above the name of a folder
-- KOReader breaks a word wider than the tile ("Encyclopedi as"). Then the name gets smaller type, until each word fits.
local function wholeWords(box, width)
    local name = box[1]
    local longest = ""
    for word in name.text:gmatch("%S+") do
        if #word > #longest then longest = word end
    end
    local function fits(font_size)
        local word = TextWidget:new{ text = longest, face = Font:getFace("cfont", font_size), bold = true }
        local w = word:getSize().w
        word:free()
        return w < width
    end
    local font_size = name.face.orig_size
    if fits(font_size) then return name end
    repeat font_size = font_size - 1 until font_size <= 10 or fits(font_size)
    box[1] = TextBoxWidget:new{
        text = name.text, face = Font:getFace("cfont", font_size), width = width, alignment = "center", bold = true,
    }
    name:free()
    return box[1]
end
local function patchMosaic()
    local MosaicMenu = require("mosaicmenu")
    local Item = upvalue(MosaicMenu._updateItemsBuildUI, "MosaicMenuItem")
    local update = Item.update
    function Item:update(...)
        local folder = isFolder(self.entry)
        if folder then self.text = try("cover grid", folderText, self.entry, self.text) or self.text end
        update(self, ...)
        if folder then
            try("cover grid", function()
                local frame = self._underline_container[1]
                while frame and not frame.radius do frame = frame[1] end
                local group = frame[1]
                local dimen, name = group.dimen, wholeWords(group[1], group.dimen.w)
                local gap = Screen:scaleBySize(8)
                local size = math.min(math.floor(dimen.w * 0.4), math.floor((dimen.h - name:getSize().h) / 2) - 2 * gap)
                local widget = size >= Screen:scaleBySize(20) and icon(folderIcon(self.entry), size)
                if widget then
                    table.insert(group, TopContainer:new{
                        dimen = dimen:copy(),
                        CenterContainer:new{ dimen = Geom:new{ w = dimen.w, h = size + 2 * gap }, widget },
                    })
                end
            end)
        end
    end
end
part("cover views", function()
    local PluginLoader = require("pluginloader")
    local loadPlugins = PluginLoader.loadPlugins
    local done
    function PluginLoader:loadPlugins(...)
        local enabled, disabled = loadPlugins(self, ...)
        if not done then
            done = true
            -- None of its widgets exists yet. The plugin itself would read these two files a moment later.
            for _i, plugin in ipairs(enabled or {}) do
                if plugin.name == "coverbrowser" then
                    part("cover list", patchList)
                    part("cover grid", patchMosaic)
                end
            end
        end
        return enabled, disabled
    end
end)

-- An empty list says so in the middle of the page as well
part("empty list", function()
    local Menu = require("ui/widget/menu")
    local updatePageInfo = Menu.updatePageInfo
    function Menu:updatePageInfo(...)
        try("empty list", function()
            if #self.item_table > 0 or not self.is_borderless then return end
            local height = self.available_height or self.inner_dimen.h - (self.others_height or Screen:scaleBySize(150))
            local widget = icon("swyr.fill.books", Screen:scaleBySize(90))
            if not widget or height < Screen:scaleBySize(300) then return end
            table.insert(self.item_group, CenterContainer:new{
                dimen = Geom:new{ w = self.inner_dimen.w, h = math.floor(height * 0.8) },
                VerticalGroup:new{
                    align = "center",
                    widget,
                    VerticalSpan:new{ width = Screen:scaleBySize(16) },
                    TextWidget:new{ text = _("Nothing here yet"), face = Font:getFace("cfont", 24), bold = true },
                },
            })
        end)
        return updatePageInfo(self, ...)
    end
end)

-- The logo beside the name in the title bar of the library. The bar keeps its height.
part("title bar", function()
    local FileManager = require("apps/filemanager/filemanager")
    local setupLayout = FileManager.setupLayout
    function FileManager:setupLayout(...)
        setupLayout(self, ...)
        try("title bar", function()
            local bar = self.title_bar
            local group = bar.title_group
            assert(group[2] == bar.title_widget and not bar.inner_title_group, "title bar is built differently")
            local w, h = 42, 40 -- one pixel of the screen for each pixel of the logo
            local logo = icon("swyr.logo", w, h)
            local grows = h - bar.title_widget:getSize().h
            if not logo or grows > group[1].width then return end
            local row = HorizontalGroup:new{
                align = "center",
                logo,
                HorizontalSpan:new{ width = Screen:scaleBySize(8) },
                bar.title_widget,
            }
            if grows > 0 then group[1].width = group[1].width - grows end
            group[2] = row
            bar.inner_title_group = row -- setTitle() measures it again
            group:resetLayout()
        end)
    end
end)

------------------------------------------------------------------------------------------------
-- Top menu: an icon before each entry
------------------------------------------------------------------------------------------------
-- KOReader's names for the entries, from its filemanager_menu_order.lua and reader_menu_order.lua
local ENTRY = {
    -- library tab
    filemanager_display_mode = "eye", filebrowser_settings = "sliders", show_filter = "funnel", sort_by = "sort-ascending",
    reverse_sorting = "arrows-down-up", sort_mixed = "shuffle-simple", start_with = "play",
    -- settings
    frontlight = "sun", night_mode = "moon-stars", network = "wifi-high", screen = "device-mobile",
    taps_and_gestures = "hand-tap", navigation = "compass", document = "file-text", language = "translate",
    device = "device-tablet", status_bar = "rows",
    -- tools
    kos = "house", read_timer = "timer", calibre = "books", exporter = "export", statistics = "chart-line-up", cloud_storage = "cloud",
    cloudstorage = "cloud", progress_sync = "arrows-clockwise", move_to_archive = "archive", wallabag = "article",
    news_downloader = "newspaper", text_editor = "note-pencil", profiles = "user-circle", qrclipboard = "qr-code",
    more_tools = "dots-three-circle", auto_frontlight = "lightbulb", battery_statistics = "battery-high",
    book_shortcuts = "bookmarks", synchronize_time = "clock", keep_alive = "sun", doc_setting_tweak = "sliders",
    terminal = "terminal", plugin_management = "puzzle-piece", patch_management = "bandaids", advanced_settings = "gear-six",
    developer_options = "bug",
    -- search
    search_settings = "gear", dictionary_lookup = "book-bookmark", dictionary_lookup_history = "clock-counter-clockwise",
    vocabbuilder = "cards", wikipedia_lookup = "globe", wikipedia_history = "clock-counter-clockwise",
    file_search = "magnifying-glass", file_search_results = "list-magnifying-glass", find_book_in_calibre_catalog = "books",
    opds = "globe-hemisphere-west", translate_current_page = "translate", fulltext_search = "magnifying-glass",
    fulltext_search_findall_results = "list-magnifying-glass", bookmark_search = "bookmarks",
    -- main
    history = "clock-counter-clockwise", open_last_document = "book-open", open_previous_document = "book-open",
    favorites = "heart", collections = "stack", bookmark_browser = "bookmark-simple", mass_storage_actions = "usb",
    ota_update = "cloud-arrow-down", help = "lifebuoy", exit_menu = "sign-out", book_status = "check-circle", book_info = "info",
    -- main, inside help and exit
    quickstart_guide = "hand-waving", search_menu = "magnifying-glass", report_bug = "bug", system_statistics = "chart-bar",
    version = "info", about = "info", restart_koreader = "arrow-clockwise", sleep = "moon", poweroff = "power",
    reboot = "arrows-clockwise", exit = "sign-out", plugins_disable_external = "puzzle-piece",
    -- in a book: contents
    table_of_contents = "list-bullets", bookmarks = "bookmarks", toggle_bookmark = "bookmark-simple",
    bookmark_browsing_mode = "eye", navi_settings = "gear", hide_nonlinear_flows = "eye", book_map = "map-trifold",
    page_browser = "grid-four", go_to = "arrow-bend-up-right", skim_to = "fast-forward", autoturn = "timer",
    go_to_previous_location = "arrow-u-up-left", go_to_next_location = "arrow-u-up-right",
    -- in a book: type
    document_settings = "sliders", set_render_style = "layout", style_tweaks = "paint-brush", change_font = "text-t",
    typography = "text-aa", switch_zoom_mode = "magnifying-glass-plus", page_overlap = "rows",
    speed_reading_module_perception_expander = "gauge", highlight_options = "highlighter", panel_zoom_options = "frame-corners",
    djvu_render_mode = "layout", selection_text = "cursor-text", start_content_selection = "cursor-text",
    -- settings, one level down
    screensaver = "image", coverimage = "image", autodim = "sun", screen_rotation = "arrow-clockwise", screen_dpi = "text-aa",
    screen_eink_opt = "sliders", autowarmth = "sun", color_rendering = "paint-brush", screen_timeout = "timer",
    fullscreen = "frame-corners", screen_notification = "bell", network_wifi = "wifi-high", network_proxy = "globe",
    network_powersave = "battery-high", network_restore = "arrow-clockwise", network_info = "info",
    network_before_wifi_action = "sliders", network_after_wifi_action = "sliders", network_dismiss_scan = "x",
    ssh = "terminal", SSH = "terminal", keyboard_layout = "keyboard", external_keyboard = "keyboard", font_ui_fallbacks = "text-t",
    time = "clock", units = "ruler", device_status_alarm = "bell", charging_led = "lightbulb", autostandby = "moon",
    autosuspend = "moon", autoshutdown = "power", pageturn_power = "power", ignore_sleepcover = "book",
    ignore_open_sleepcover = "book", cover_events = "book", mass_storage_settings = "usb", file_ext_assoc = "file",
    screenshot = "image", dictionary_settings = "book-bookmark", wikipedia_settings = "globe",
    translation_settings = "translate", fulltext_search_settings = "magnifying-glass",
}
part("menu entries", function()
    local TouchMenu = require("ui/widget/touchmenu")
    local Item = upvalue(TouchMenu.updateItems, "TouchMenuItem")
    local size, gap = Screen:scaleBySize(24), Screen:scaleBySize(10)
    local function name(item) return item.id and ENTRY[item.id] end
    local init = Item.init
    function Item:init(...)
        init(self, ...)
        try("menu entries", function()
            local list, any = self.menu.item_table, false
            for i = 1, #list do
                if name(list[i]) then any = true break end
            end
            if not any then return end
            local row, text = self.item_frame[1], self.item_frame[1][2]
            local widget = name(self.item) and icon("swyr." .. name(self.item), size)
            -- An entry without an icon keeps the place free, so the words stay in one line
            table.insert(row, 2, widget or HorizontalSpan:new{ width = size })
            table.insert(row, 3, HorizontalSpan:new{ width = gap })
            text:setMaxWidth(text.max_width - size - gap)
            self.text_truncated = text:isTruncated()
            row:resetLayout()
        end)
    end
end)

------------------------------------------------------------------------------------------------
-- Dialogs: an icon before the word on a button, where there is room for both
------------------------------------------------------------------------------------------------
part("dialog buttons", function()
    local Button = require("ui/widget/button")
    local ButtonTable = require("ui/widget/buttontable")
    local BookList = require("ui/widget/booklist")
    local WORD = {}
    local function word(name, ...)
        for _i, text in ipairs({ ... }) do WORD[text] = "swyr." .. name end
    end
    word("clipboard-text", _("Paste"), C_("File", "Paste"), _("Paste to folder"))
    word("check-square", _("Select"), _("Select files"), _("Select all files in folder"), _("Select all"))
    word("pencil-simple", _("Rename"), _("Edit note"), _("Rename collection"))
    word("trash", _("Delete"), _("Remove"), _("Delete highlight"), _("Delete note"), _("Remove from history"),
        _("Remove collection"), _("Remove from collection"))
    word("scissors", _("Cut"), _("Move"))
    word("copy", _("Copy"), C_("File", "Copy"), C_("Text", "Copy"))
    word("book-open", BookList.getBookStatusString("reading", false, true))
    word("pause-circle", BookList.getBookStatusString("abandoned", false, true))
    word("check-circle", BookList.getBookStatusString("complete", false, true))
    word("eraser", _("Reset"))
    word("stack", _("Collections…"), _("Collections"))
    word("export", _("Export highlights"))
    word("bookmarks", _("Bookmark browser"), _("Bookmarks"))
    word("book-open", _("Open with…"), _("Open"))
    word("info", _("Book information"), _("Details"))
    word("image", _("Book cover"))
    word("article", _("Book description"))
    word("house", _("Set as HOME folder"), _("Set as HOME"), _("Go to HOME folder"))
    word("folder-star", _("Folder shortcuts"))
    word("eye-slash", _("Ignore cover"), _("Ignore metadata"))
    word("eye", _("Unignore cover"), _("Unignore metadata"))
    word("arrows-clockwise", _("Refresh cached book information"))
    word("images", _("Extract and cache book information"))
    word("star", _("Add to folder shortcuts"), _("Remove from folder shortcuts"))
    word("folder-plus", _("New folder"))
    word("folder-open", _("Show folder"))
    word("list-checks", _("Show selected files list"))
    word("shuffle-simple", _("Open random document"))
    word("upload-simple", _("Import files here"))
    word("x", _("Exit select mode"), _("Deselect all"))
    word("highlighter", _("Highlight"))
    word("note-pencil", _("Add note"), _("Note"))
    word("globe", _("Wikipedia"), _("Search Wikipedia"))
    word("book-bookmark", _("Dictionary"), _("Search dictionary"))
    word("translate", _("Translate"))
    word("magnifying-glass", _("Search"), _("Search…"))
    word("link", _("Follow Link"))
    word("power", _("Power off"))
    word("arrows-clockwise", _("Restart"))
    word("moon", _("Sleep"))

    local gap = Screen:scaleBySize(6)
    local function decorate(button)
        if button.swyr_row or button.icon or button.checked_func or not button.text then return end
        local label, box = button.label_widget, button.label_container
        local name = WORD[(button.text:gsub("%s+✓$", ""))]
        if not name or box[1] ~= label or button.did_truncation_tweaks or label:isTruncated() then return end
        local size = math.min(box.dimen.h, Screen:scaleBySize(22))
        if label:getSize().w + size + gap > box.dimen.w then return end
        local widget = icon(name, size)
        if not widget then return end
        widget.dim = not button.enabled
        box[1] = HorizontalGroup:new{ align = "center", widget, HorizontalSpan:new{ width = gap }, label }
        button.swyr_icon, button.swyr_row = widget, box[1]
        if button._min_needed_width then button._min_needed_width = button._min_needed_width + size + gap end
    end

    -- Only buttons in the tables of dialogs. A button that builds itself again gets its icon again.
    local in_table = 0
    local tableInit = ButtonTable.init
    function ButtonTable:init(...)
        in_table = in_table + 1
        local ok, err = pcall(tableInit, self, ...)
        in_table = in_table - 1
        if not ok then error(err, 0) end
    end
    local init = Button.init
    function Button:init(...)
        self.swyr_icon, self.swyr_row = nil, nil
        init(self, ...)
        if in_table > 0 or self.swyr_button then
            self.swyr_button = true
            try("dialog buttons", decorate, self)
        end
    end
    -- What KOReader does to the word, done to the icon
    local setText = Button.setText
    function Button:setText(...)
        setText(self, ...)
        if self.swyr_row then self.swyr_row:resetLayout() end
    end
    for _i, change in ipairs({ "enable", "disable", "disableWithoutDimming" }) do
        local method = Button[change]
        Button[change] = function(self, ...)
            method(self, ...)
            if self.swyr_icon then self.swyr_icon.dim = change == "disable" and not self.enabled end
        end
    end
    local highlight, undo = Button._doFeedbackHighlight, Button._undoFeedbackHighlight
    function Button:_doFeedbackHighlight(...)
        -- KOReader turns the colours round by hand here, unless it inverts the whole frame
        if self.swyr_icon and (self[1].radius == nil or self.background) then self.swyr_icon.invert = true end
        return highlight(self, ...)
    end
    function Button:_undoFeedbackHighlight(...)
        if self.swyr_icon then self.swyr_icon.invert = nil end
        return undo(self, ...)
    end
end)

end)
