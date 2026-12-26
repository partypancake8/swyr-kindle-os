-- keys.lua: the only settings the swyr look sets in settings.reader.lua.
-- key    name in the file; "footer.time" means time inside footer
-- value  what swyr sets
-- stock  what KOReader itself writes there. A key is set when it is missing or still
--        holds a stock value. Anything else is the owner's own choice and stays.
-- Key names checked in KOReader v2026.07.1, file named at each group.
return {
    -- The menu font is not here: see user-patches/1-swyr-fonts.lua for why.

    -- Book font for books that have no font of their own yet: apps/reader/modules/readerfont.lua
    { key = "cre_font", value = "Literata" },

    -- Start in the book folders: reader.lua, ui/widget/filechooser.lua
    { key = "start_with", value = "filemanager" },
    { key = "home_dir", value = "/mnt/us/documents" },
    { key = "lock_home_folder", value = true },     -- no "up" row above the book folders
    { key = "show_hidden", value = false },         -- .sdr folders are never shown by KOReader
    { key = "items_per_page", value = 10 },         -- bigger rows in plain lists, KOReader uses 14
    { key = "quickstart_shown_version", value = 202607010000 }, -- no welcome guide on a fresh setup

    -- Sleep: always the swyr picture, not the cover of the last book: ui/screensaver.lua.
    -- Each folder holds one picture, because KOReader picks at random inside it.
    { key = "screensaver_type", value = "random_image", stock = { "disable", "cover" } },
    { key = "screensaver_dir", value = "/usr/share/swyr/koreader-sleep" },
    { key = "screensaver_img_background", value = "white", stock = { "black" } },
    { key = "screensaver_show_message", value = false, stock = { true } },
    { key = "poweroff_screensaver_type", value = "random_image" },
    { key = "poweroff_screensaver_dir", value = "/usr/share/swyr/koreader-off" },
    { key = "reboot_screensaver_type", value = "random_image" },
    { key = "reboot_screensaver_dir", value = "/usr/share/swyr/koreader-restart" },

    -- Reading status bar: page, percent, time and battery together, nothing else.
    -- apps/reader/modules/readerfooter.lua. Whether the bar shows at all is left as it is.
    { key = "footer.all_at_once", value = true, stock = { false }, inside = true },
    { key = "footer.pages_left", value = false, stock = { true }, inside = true },
    { key = "footer.book_time_to_read", value = false, stock = { true }, inside = true },
    { key = "footer.chapter_time_to_read", value = false, stock = { true }, inside = true },
    { key = "footer.toc_markers", value = false, stock = { true }, inside = true },
    { key = "footer.text_font_face", value = "./fonts/swyr/Inter-Medium.ttf",
      stock = { "./fonts/noto/NotoSans-Regular.ttf" }, inside = true },
    { key = "reader_footer_custom_text", value = "swyr", stock = { "KOReader" } },
}
-- inside = true: only when the table is already there. KOReader does not fill in the rest
-- of a half written footer table, so on a fresh setup its own defaults must come first.
